/*
 * Copyright (C) 2019 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.android.settings.deviceinfo.firmwareversion;

import android.app.settings.SettingsEnums;
import android.content.Context;
import android.os.Bundle;
import android.os.SystemProperties;
import android.view.View;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.preference.Preference;
import androidx.preference.PreferenceScreen;

import com.android.settings.R;
import com.android.settings.dashboard.DashboardFragment;
import com.android.settings.flags.Flags;
import com.android.settings.search.BaseSearchIndexProvider;
import com.android.settingslib.search.SearchIndexable;

import com.google.android.material.appbar.AppBarLayout;
import com.google.android.material.appbar.CollapsingToolbarLayout;

@SearchIndexable
public class FirmwareVersionSettings extends DashboardFragment {

    @Override
    public void onCreatePreferences(Bundle savedInstanceState, String rootKey) {
        super.onCreatePreferences(savedInstanceState, rootKey);
        PreferenceScreen screen = getPreferenceScreen();
        if (screen == null) {
            return;
        }

        // Keep the platform preferences, including their availability, intents and copy actions.
        styleRow(screen, "os_firmware_version", 0);
        styleRow(screen, "security_key", 30);
        styleRow(screen, "base_band", 40);
        styleRow(screen, "kernel_version", 50);
        styleRow(screen, "module_version", 60);
        styleRow(screen, "os_build_number", 70);

        String release = SystemProperties.get("ro.klee.version", "1.0");
        String version = release.startsWith("V") || release.startsWith("v")
                ? release : "V" + release;
        addDetail(screen, "klee_version", R.string.klee_firmware_version, version, 10);
        addDetail(screen, "klee_maintainer", R.string.klee_firmware_maintainer,
                getString(R.string.klee_firmware_author), 20);
        if (getHeaderView() == null) {
            setHeaderView(R.layout.klee_firmware_header);
        }
        TextView label = getHeaderView().findViewById(R.id.klee_banner_version);
        label.setText(version);
    }

    private static void styleRow(PreferenceScreen screen, String key, int order) {
        Preference preference = screen.findPreference(key);
        if (preference != null) {
            preference.setOrder(order);
            preference.setLayoutResource(R.layout.klee_firmware_row);
        }
    }

    private static void addDetail(PreferenceScreen screen, String key, int title,
            String value, int order) {
        Preference detail = new Preference(screen.getContext());
        detail.setKey(key);
        detail.setPersistent(false);
        detail.setSelectable(false);
        detail.setCopyingEnabled(true);
        detail.setTitle(title);
        detail.setSummary(value);
        detail.setOrder(order);
        detail.setLayoutResource(R.layout.klee_firmware_row);
        screen.addPreference(detail);
    }

    @Override
    protected boolean isPreferenceSpacingEnabled() {
        return false;
    }

    @Override
    public void onViewCreated(@NonNull View view, @Nullable Bundle savedInstanceState) {
        super.onViewCreated(view, savedInstanceState);
        setDivider(null);
        AppBarLayout bar = requireActivity().findViewById(R.id.app_bar);
        if (bar != null && savedInstanceState == null
                && getResources().getConfiguration().screenHeightDp >= 600) {
            bar.setExpanded(true, false);
        }
        CollapsingToolbarLayout title = requireActivity().findViewById(
                com.android.settingslib.collapsingtoolbar.R.id.collapsing_toolbar);
        if (title != null) {
            title.setExpandedTitleMarginStart(
                    getResources().getDimensionPixelSize(R.dimen.klee_firmware_padding));
        }
    }

    @Override
    public @Nullable String getPreferenceScreenBindingKey(@NonNull Context context) {
        return FirmwareVersionScreen.KEY;
    }

    @Override
    protected int getPreferenceScreenResId() {
        return R.xml.firmware_version;
    }

    @Override
    protected String getLogTag() {
        return "FirmwareVersionSettings";
    }

    @Override
    public int getMetricsCategory() {
        return SettingsEnums.DIALOG_FIRMWARE_VERSION;
    }

    public static final BaseSearchIndexProvider SEARCH_INDEX_DATA_PROVIDER =
            new BaseSearchIndexProvider(
                    Flags.catalystSettingsSearch() ? 0 : R.xml.firmware_version);
}
